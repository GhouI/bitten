/* std::basic_ios, basic_ostream, basic_istream and the string streams. */
#include "ios.h"

namespace std {
inline namespace __1 {

#define STREAM template <class C, class T>
#define OS basic_ostream<C, T>
#define IS basic_istream<C, T>

STREAM basic_ios<C, T>::~basic_ios() {}
STREAM basic_ios<C, T> &basic_ios<C, T>::copyfmt(const basic_ios &r) {
    if (this == &r) return *this;
    __call_callbacks(erase_event);
    ios_base::copyfmt(r);
    __tie_ = r.__tie_;
    __fill_ = r.__fill_;
    __call_callbacks(copyfmt_event);
    exceptions(r.exceptions());
    return *this;
}

/* ---- output ---- */
STREAM OS::~basic_ostream() {}
STREAM OS::sentry::sentry(basic_ostream &os) : __ok_(false), __os_(os) {
    if (!os.good()) return;
    if (os.tie()) os.tie()->flush();
    __ok_ = true;
}
STREAM OS::sentry::~sentry() {
    if (!__os_.rdbuf() || !__os_.good() || !(__os_.flags() & ios_base::unitbuf) || uncaught_exception()) return;
    try {
        if (__os_.rdbuf()->pubsync() == -1) __os_.setstate(ios_base::badbit);
    } catch (...) {
    }
}
STREAM template <class V> OS &OS::__put_number(V v) {
    try {
        sentry ok(*this);
        if (ok && use_facet<num_put<C>>(this->getloc()).put(ostreambuf_iterator<C, T>(this->rdbuf()), *this, this->fill(), v).failed())
            this->setstate(ios_base::badbit | ios_base::failbit);
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
    }
    return *this;
}
/* Negative shorts print their own bits in octal and hexadecimal. */
#define PRINT_SMALL(type, bits, wide)                                                               \
    STREAM OS &OS::operator<<(type n) {                                                             \
        ios_base::fmtflags base = this->flags() & ios_base::basefield;                              \
        return __put_number(base == ios_base::oct || base == ios_base::hex ? (wide)(bits)n : (wide)n); \
    }
#define PRINT(type, as) STREAM OS &OS::operator<<(type v) { return __put_number((as)v); }
PRINT_SMALL(short, unsigned short, long)
PRINT_SMALL(int, unsigned int, long)
PRINT(bool, bool)
PRINT(unsigned short, unsigned long)
PRINT(unsigned int, unsigned long)
PRINT(long, long)
PRINT(unsigned long, unsigned long)
PRINT(long long, long long)
PRINT(unsigned long long, unsigned long long)
PRINT(float, double)
PRINT(double, double)
PRINT(long double, long double)
PRINT(const void *, const void *)

STREAM OS &OS::operator<<(basic_streambuf<C, T> *b) {
    try {
        sentry ok(*this);
        if (!ok) return *this;
        if (!b) {
            this->setstate(ios_base::badbit);
            return *this;
        }
        size_t n = 0;
        try {
            for (typename T::int_type c = b->sgetc(); !is_eof<T>(c); c = b->snextc(), n++)
                if (is_eof<T>(this->rdbuf()->sputc((C)c))) break;
        } catch (...) {
            this->__set_failbit_and_consider_rethrow();
            return *this;
        }
        if (!n) this->setstate(ios_base::failbit);
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
    }
    return *this;
}
STREAM OS &OS::put(C c) { return write(&c, 1); }
STREAM OS &OS::write(const C *s, streamsize n) {
    try {
        sentry ok(*this);
        if (ok && n && this->rdbuf()->sputn(s, n) != n) this->setstate(ios_base::badbit);
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
    }
    return *this;
}
STREAM OS &OS::flush() {
    try {
        if (this->rdbuf()) {
            sentry ok(*this);
            if (ok && this->rdbuf()->pubsync() == -1) this->setstate(ios_base::badbit);
        }
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
    }
    return *this;
}
STREAM streampos OS::tellp() {
    return this->fail() ? streampos(-1) : this->rdbuf()->pubseekoff(0, ios_base::cur, ios_base::out);
}
STREAM OS &OS::seekp(streampos p) {
    sentry ok(*this);
    if (!this->fail() && this->rdbuf()->pubseekpos(p, ios_base::out) == -1) this->setstate(ios_base::failbit);
    return *this;
}
STREAM OS &OS::seekp(streamoff o, ios_base::seekdir d) {
    sentry ok(*this);
    if (!this->fail() && this->rdbuf()->pubseekoff(o, d, ios_base::out) == -1) this->setstate(ios_base::failbit);
    return *this;
}

/* ---- input ---- */
STREAM IS::~basic_istream() {}
STREAM IS::sentry::sentry(basic_istream &is, bool noskipws) : __ok_(false) {
    if (!is.good()) {
        is.setstate(ios_base::failbit);
        return;
    }
    if (is.tie()) is.tie()->flush();
    if (!noskipws && (is.flags() & ios_base::skipws)) {
        const ctype<C> &ct = use_facet<ctype<C>>(is.getloc());
        basic_streambuf<C, T> *b = is.rdbuf();
        typename T::int_type c = b->sgetc();
        while (!is_eof<T>(c) && ct.is(ctype_base::space, (C)c)) c = b->snextc();
        if (is_eof<T>(c)) is.setstate(ios_base::failbit | ios_base::eofbit);
    }
    __ok_ = is.good();
}
STREAM template <class V> ios_base::iostate IS::__get_number(V &v) {
    ios_base::iostate state = ios_base::goodbit;
    try {
        sentry ok(*this);
        if (ok) use_facet<num_get<C>>(this->getloc()).get(istreambuf_iterator<C, T>(this->rdbuf()), istreambuf_iterator<C, T>(), *this, state, v);
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
        return ios_base::goodbit;
    }
    return state;
}
/* short and int are read as long and clamped. The value is stored before
 * the state, which may throw. */
#define READ_SMALL(type, lowest, highest)                       \
    STREAM IS &IS::operator>>(type &v) {                        \
        long wide = v; /* unchanged when nothing is read */     \
        ios_base::iostate state = __get_number(wide);           \
        if (wide < lowest || wide > highest) {                  \
            wide = wide < lowest ? lowest : highest;            \
            state |= ios_base::failbit;                         \
        }                                                       \
        v = (type)wide;                                         \
        this->setstate(state);                                  \
        return *this;                                           \
    }
#define READ(type)                         \
    STREAM IS &IS::operator>>(type &v) {   \
        this->setstate(__get_number(v));   \
        return *this;                      \
    }
READ_SMALL(short, SHRT_MIN, SHRT_MAX)
READ_SMALL(int, INT_MIN, INT_MAX)
READ(bool)
READ(unsigned short)
READ(unsigned int)
READ(long)
READ(unsigned long)
READ(long long)
READ(unsigned long long)
READ(float)
READ(double)
READ(long double)
READ(void *)

/* Unformatted input: f does the work and returns state bits to set.
 * keep_eof: an end already reached does not stop it (unget, seekg). */
STREAM template <class F> IS &IS::__unformatted(bool keep_eof, bool keep_count, F f) {
    if (!keep_count) __gc_ = 0;
    if (keep_eof) this->clear(this->rdstate() & ~ios_base::eofbit);
    ios_base::iostate state = ios_base::goodbit;
    try {
        sentry ok(*this, true);
        if (ok) state = f(this->rdbuf());
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
        return *this;
    }
    this->setstate(state);
    return *this;
}
#define INPUT(keep_eof, keep_count) __unformatted(keep_eof, keep_count, [&](basic_streambuf<C, T> *b) -> ios_base::iostate {
#define END_INPUT })

STREAM IS &IS::operator>>(basic_streambuf<C, T> *to) {
    __gc_ = 0;
    ios_base::iostate state = ios_base::goodbit;
    try {
        sentry ok(*this, true);
        if (!ok) return *this;
        if (!to) state = ios_base::failbit;
        else {
            try {
                for (;;) {
                    int_type c = this->rdbuf()->sgetc();
                    if (is_eof<T>(c)) {
                        state |= ios_base::eofbit;
                        break;
                    }
                    if (is_eof<T>(to->sputc((C)c))) break;
                    __gc_++;
                    this->rdbuf()->sbumpc();
                }
            } catch (...) {
                if (!__gc_) this->__set_failbit_and_consider_rethrow();
            }
            if (!__gc_) state |= ios_base::failbit;
        }
    } catch (...) {
        this->__set_badbit_and_consider_rethrow();
        return *this;
    }
    this->setstate(state);
    return *this;
}
STREAM typename IS::int_type IS::get() {
    int_type c = T::eof();
    INPUT(false, false)
        c = b->sbumpc();
        if (is_eof<T>(c)) return ios_base::failbit | ios_base::eofbit;
        __gc_ = 1;
        return ios_base::goodbit;
    END_INPUT;
    return c;
}
STREAM IS &IS::get(C &c) {
    int_type i = get();
    if (!is_eof<T>(i)) c = (C)i;
    return *this;
}
STREAM IS &IS::get(C *s, streamsize n) { return get(s, n, this->widen('\n')); }
STREAM IS &IS::get(C *s, streamsize n, C delim) {
    if (n > 0) *s = C();
    return INPUT(false, false)
        if (n <= 0) return ios_base::failbit;
        ios_base::iostate state = ios_base::goodbit;
        while (__gc_ < n - 1) {
            int_type c = b->sgetc();
            if (is_eof<T>(c)) {
                state |= ios_base::eofbit;
                break;
            }
            if ((C)c == delim) break;
            *s++ = (C)c;
            __gc_++;
            b->sbumpc();
        }
        *s = C();
        return __gc_ ? state : state | ios_base::failbit;
    END_INPUT;
}
STREAM IS &IS::get(basic_streambuf<C, T> &to) { return get(to, this->widen('\n')); }
STREAM IS &IS::get(basic_streambuf<C, T> &to, C delim) {
    return INPUT(false, false)
        ios_base::iostate state = ios_base::goodbit;
        for (;;) {
            int_type c = b->sgetc();
            if (is_eof<T>(c)) {
                state |= ios_base::eofbit;
                break;
            }
            if ((C)c == delim || is_eof<T>(to.sputc((C)c))) break;
            __gc_++;
            b->sbumpc();
        }
        return __gc_ ? state : state | ios_base::failbit;
    END_INPUT;
}
STREAM IS &IS::getline(C *s, streamsize n) { return getline(s, n, this->widen('\n')); }
STREAM IS &IS::getline(C *s, streamsize n, C delim) {
    if (n > 0) *s = C();
    streamsize stored = 0;
    return INPUT(false, false)
        ios_base::iostate state = ios_base::goodbit;
        for (;;) {
            int_type c = b->sgetc();
            if (is_eof<T>(c)) {
                state |= ios_base::eofbit;
                break;
            }
            if ((C)c == delim) {
                b->sbumpc();
                __gc_++;
                break;
            }
            if (stored >= n - 1) {
                state |= ios_base::failbit;
                break;
            }
            s[stored++] = (C)c;
            b->sbumpc();
            __gc_++;
        }
        if (n > 0) s[stored] = C();
        return __gc_ ? state : state | ios_base::failbit;
    END_INPUT;
}
STREAM IS &IS::ignore(streamsize n, int_type delim) {
    return INPUT(false, false)
        while (n == LONG_MAX || __gc_ < n) {
            int_type c = b->sbumpc();
            if (is_eof<T>(c)) return ios_base::eofbit;
            __gc_++;
            if (c == delim) break;
        }
        return ios_base::goodbit;
    END_INPUT;
}
STREAM typename IS::int_type IS::peek() {
    int_type c = T::eof();
    INPUT(false, false)
        c = b->sgetc();
        return is_eof<T>(c) ? ios_base::eofbit : ios_base::goodbit;
    END_INPUT;
    return c;
}
STREAM IS &IS::read(C *s, streamsize n) {
    return INPUT(false, false)
        __gc_ = b->sgetn(s, n);
        return __gc_ == n ? ios_base::goodbit : ios_base::failbit | ios_base::eofbit;
    END_INPUT;
}
STREAM streamsize IS::readsome(C *s, streamsize n) {
    INPUT(false, false)
        streamsize there = b->in_avail();
        if (there == -1) return ios_base::eofbit;
        if (there > 0) {
            __gc_ = b->sgetn(s, min(there, n));
            if (__gc_ != min(there, n)) return ios_base::failbit | ios_base::eofbit;
        }
        return ios_base::goodbit;
    END_INPUT;
    return __gc_;
}
STREAM IS &IS::putback(C c) {
    return INPUT(true, false)
        return is_eof<T>(b->sputbackc(c)) ? ios_base::badbit : ios_base::goodbit;
    END_INPUT;
}
STREAM IS &IS::unget() {
    return INPUT(true, false)
        return is_eof<T>(b->sungetc()) ? ios_base::badbit : ios_base::goodbit;
    END_INPUT;
}
STREAM int IS::sync() {
    int r = -1;
    if (!this->rdbuf()) return r;
    INPUT(false, true)
        if (b->pubsync() == -1) return ios_base::badbit;
        r = 0;
        return ios_base::goodbit;
    END_INPUT;
    return r;
}
STREAM streampos IS::tellg() {
    streampos p(-1);
    INPUT(false, true)
        p = b->pubseekoff(0, ios_base::cur, ios_base::in);
        return ios_base::goodbit;
    END_INPUT;
    return p;
}
STREAM IS &IS::seekg(streampos p) {
    return INPUT(true, true)
        return b->pubseekpos(p, ios_base::in) == -1 ? ios_base::failbit : ios_base::goodbit;
    END_INPUT;
}
STREAM IS &IS::seekg(streamoff o, ios_base::seekdir d) {
    return INPUT(true, true)
        return b->pubseekoff(o, d, ios_base::in) == -1 ? ios_base::failbit : ios_base::goodbit;
    END_INPUT;
}

STREAM basic_iostream<C, T>::~basic_iostream() {}

template class basic_ios<char>;
template class basic_ios<wchar_t>;
template class basic_ostream<char>;
template class basic_ostream<wchar_t>;
template class basic_istream<char>;
template class basic_istream<wchar_t>;
template class basic_iostream<char>;
template class basic_iostream<wchar_t>;
template class basic_istringstream<char>;
template class basic_ostringstream<char>;
template class basic_stringstream<char>;

} // namespace __1
} // namespace std
