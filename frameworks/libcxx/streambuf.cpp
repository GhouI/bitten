/* std::basic_streambuf and std::basic_stringbuf. */
#include "ios.h"

namespace std {
inline namespace __1 {

#define BUF template <class C, class T>
#define SB basic_streambuf<C, T>

BUF SB::basic_streambuf() : __binp_(), __ninp_(), __einp_(), __bout_(), __nout_(), __eout_() {}
BUF SB::basic_streambuf(const basic_streambuf &) = default;
BUF SB &SB::operator=(const basic_streambuf &) = default;
BUF SB::~basic_streambuf() {}
BUF void SB::swap(basic_streambuf &r) {
    __1::swap(__loc_, r.__loc_);
    __1::swap(__binp_, r.__binp_);
    __1::swap(__ninp_, r.__ninp_);
    __1::swap(__einp_, r.__einp_);
    __1::swap(__bout_, r.__bout_);
    __1::swap(__nout_, r.__nout_);
    __1::swap(__eout_, r.__eout_);
}

/* ---- public interface ---- */
BUF locale SB::pubimbue(const locale &l) {
    imbue(l);
    locale old = __loc_;
    __loc_ = l;
    return old;
}
BUF locale SB::getloc() const { return __loc_; }
BUF SB *SB::pubsetbuf(C *s, streamsize n) { return setbuf(s, n); }
BUF typename SB::pos_type SB::pubseekoff(off_type o, ios_base::seekdir d, ios_base::openmode m) { return seekoff(o, d, m); }
BUF typename SB::pos_type SB::pubseekpos(pos_type p, ios_base::openmode m) { return seekpos(p, m); }
BUF int SB::pubsync() { return sync(); }
BUF streamsize SB::in_avail() { return __ninp_ < __einp_ ? __einp_ - __ninp_ : showmanyc(); }
BUF typename SB::int_type SB::snextc() { return is_eof<T>(sbumpc()) ? T::eof() : sgetc(); }
BUF typename SB::int_type SB::sbumpc() { return __ninp_ == __einp_ ? uflow() : T::to_int_type(*__ninp_++); }
BUF typename SB::int_type SB::sgetc() { return __ninp_ == __einp_ ? underflow() : T::to_int_type(*__ninp_); }
BUF streamsize SB::sgetn(C *s, streamsize n) { return xsgetn(s, n); }
BUF typename SB::int_type SB::sputbackc(C c) {
    if (__binp_ == __ninp_ || c != __ninp_[-1]) return pbackfail(T::to_int_type(c));
    return T::to_int_type(*--__ninp_);
}
BUF typename SB::int_type SB::sungetc() { return __binp_ == __ninp_ ? pbackfail() : T::to_int_type(*--__ninp_); }
BUF typename SB::int_type SB::sputc(C c) {
    if (__nout_ == __eout_) return overflow(T::to_int_type(c));
    *__nout_++ = c;
    return T::to_int_type(c);
}
BUF streamsize SB::sputn(const C *s, streamsize n) { return xsputn(s, n); }
BUF void SB::gbump(int n) { __ninp_ += n; }
BUF void SB::setg(C *b, C *n, C *e) { __binp_ = b; __ninp_ = n; __einp_ = e; }
BUF void SB::pbump(int n) { __nout_ += n; }
BUF void SB::setp(C *b, C *e) { __bout_ = __nout_ = b; __eout_ = e; }

/* ---- defaults of the virtual functions ---- */
BUF void SB::imbue(const locale &) {}
BUF SB *SB::setbuf(C *, streamsize) { return this; }
BUF typename SB::pos_type SB::seekoff(off_type, ios_base::seekdir, ios_base::openmode) { return pos_type(-1); }
BUF typename SB::pos_type SB::seekpos(pos_type, ios_base::openmode) { return pos_type(-1); }
BUF int SB::sync() { return 0; }
BUF streamsize SB::showmanyc() { return 0; }
BUF streamsize SB::xsgetn(C *s, streamsize n) {
    streamsize got = 0;
    while (got < n) {
        if (streamsize here = min(__einp_ - __ninp_, n - got); here > 0) {
            memcpy(s + got, __ninp_, (size_t)here * sizeof(C));
            __ninp_ += here;
            got += here;
            continue;
        }
        int_type c = uflow();
        if (is_eof<T>(c)) break;
        s[got++] = (C)c;
    }
    return got;
}
BUF typename SB::int_type SB::underflow() { return T::eof(); }
BUF typename SB::int_type SB::uflow() { return is_eof<T>(underflow()) ? T::eof() : T::to_int_type(*__ninp_++); }
BUF typename SB::int_type SB::pbackfail(int_type) { return T::eof(); }
BUF streamsize SB::xsputn(const C *s, streamsize n) {
    streamsize put = 0;
    while (put < n) {
        if (streamsize room = min(__eout_ - __nout_, n - put); room > 0) {
            memcpy(__nout_, s + put, (size_t)room * sizeof(C));
            __nout_ += room;
            put += room;
            continue;
        }
        if (is_eof<T>(overflow(T::to_int_type(s[put])))) break;
        put++;
    }
    return put;
}
BUF typename SB::int_type SB::overflow(int_type) { return T::eof(); }

/* ---- basic_stringbuf: the get and put areas are the string's storage ---- */
#define STRBUF template <class C, class T, class A>
#define SSB basic_stringbuf<C, T, A>

STRBUF typename SSB::positions SSB::__save() const {
    positions p;
    const C *b = __str_.data();
    if (this->eback()) {
        p.in = this->eback() - b;
        p.in_next = this->gptr() - b;
        p.in_end = this->egptr() - b;
    }
    if (this->pbase()) {
        p.out = this->pbase() - b;
        p.out_next = this->pptr() - this->pbase();
        p.out_end = this->epptr() - b;
    }
    if (__hm_) p.high = __hm_ - b;
    return p;
}
STRBUF void SSB::__restore(const positions &p) {
    C *b = __str_.data();
    if (p.in >= 0) this->setg(b + p.in, b + p.in_next, b + p.in_end);
    else this->setg(nullptr, nullptr, nullptr);
    if (p.out >= 0) {
        this->setp(b + p.out, b + p.out_end);
        this->pbump((int)p.out_next);
    } else this->setp(nullptr, nullptr);
    __hm_ = p.high >= 0 ? b + p.high : nullptr;
}
STRBUF SSB::basic_stringbuf(basic_stringbuf &&r) : __hm_(nullptr), __mode_(r.__mode_) {
    swap(r);
    r.str(string_type());
}
STRBUF SSB &SSB::operator=(basic_stringbuf &&r) {
    swap(r);
    r.str(string_type());
    return *this;
}
STRBUF void SSB::swap(basic_stringbuf &r) {
    positions mine = __save(), theirs = r.__save();
    basic_streambuf<C, T>::swap(r);
    __1::swap(__str_, r.__str_);
    __1::swap(__mode_, r.__mode_);
    __restore(theirs);
    r.__restore(mine);
}
STRBUF typename SSB::string_type SSB::str() const {
    if (__mode_ & ios_base::out) {
        if (__hm_ < this->pptr()) __hm_ = this->pptr();
        return string_type(this->pbase(), __hm_);
    }
    if (__mode_ & ios_base::in) return string_type(this->eback(), this->egptr());
    return string_type();
}
STRBUF void SSB::str(const string_type &s) {
    __str_ = s;
    __hm_ = nullptr;
    this->setg(nullptr, nullptr, nullptr);
    this->setp(nullptr, nullptr);
    size_t n = __str_.size();
    if (__mode_ & ios_base::in) {
        C *b = __str_.data();
        __hm_ = b + n;
        this->setg(b, b, b + n);
    }
    if (__mode_ & ios_base::out) {
        __str_.resize(__str_.capacity());
        C *b = __str_.data();
        __hm_ = b + n;
        if (__mode_ & ios_base::in) this->setg(b, b, b + n);
        this->setp(b, b + __str_.size());
        if (__mode_ & (ios_base::app | ios_base::ate)) {
            for (; n > INT_MAX; n -= INT_MAX) this->pbump(INT_MAX);
            this->pbump((int)n);
        }
    }
}
STRBUF typename SSB::int_type SSB::underflow() {
    if (__hm_ < this->pptr()) __hm_ = this->pptr();
    if (__mode_ & ios_base::in) {
        if (this->egptr() < __hm_) this->setg(this->eback(), this->gptr(), __hm_);
        if (this->gptr() < this->egptr()) return T::to_int_type(*this->gptr());
    }
    return T::eof();
}
STRBUF typename SSB::int_type SSB::pbackfail(int_type c) {
    if (__hm_ < this->pptr()) __hm_ = this->pptr();
    if (this->eback() < this->gptr()) {
        if (is_eof<T>(c)) {
            this->setg(this->eback(), this->gptr() - 1, __hm_);
            return 0;
        }
        if ((__mode_ & ios_base::out) || (C)c == this->gptr()[-1]) {
            this->setg(this->eback(), this->gptr() - 1, __hm_);
            *this->gptr() = (C)c;
            return c;
        }
    }
    return T::eof();
}
STRBUF typename SSB::int_type SSB::overflow(int_type c) {
    if (is_eof<T>(c)) return 0;
    if (this->pptr() == this->epptr()) {
        if (!(__mode_ & ios_base::out)) return T::eof();
        try {
            ptrdiff_t next = this->pptr() - this->pbase(), high = __hm_ - this->pbase();
            ptrdiff_t get = this->gptr() - this->eback();
            __str_.push_back(C());
            __str_.resize(__str_.capacity());
            C *b = __str_.data();
            this->setp(b, b + __str_.size());
            this->__restore({(__mode_ & ios_base::in) ? 0 : -1, get, high, 0, next, (ptrdiff_t)__str_.size(), high});
        } catch (...) {
            return T::eof();
        }
    }
    if (__hm_ < this->pptr() + 1) __hm_ = this->pptr() + 1;
    if (__mode_ & ios_base::in) this->setg(this->eback(), this->gptr(), __hm_);
    return this->sputc((C)c);
}
STRBUF streampos SSB::seekoff(streamoff off, ios_base::seekdir way, ios_base::openmode which) {
    if (__hm_ < this->pptr()) __hm_ = this->pptr();
    bool in = which & ios_base::in, out = which & ios_base::out;
    if ((!in && !out) || (in && out && way == ios_base::cur)) return streampos(-1);
    const C *start = __str_.data();
    streamoff high = __hm_ ? __hm_ - start : 0, at;
    if (way == ios_base::beg) at = 0;
    else if (way == ios_base::cur) at = in ? this->gptr() - this->eback() : this->pptr() - this->pbase();
    else if (way == ios_base::end) at = high;
    else return streampos(-1);
    at += off;
    if (at < 0 || at > high) return streampos(-1);
    if (at && ((in && !this->gptr()) || (out && !this->pptr()))) return streampos(-1);
    if (in) this->setg(this->eback(), this->eback() + at, __hm_);
    if (out) {
        this->setp(this->pbase(), this->epptr());
        streamoff n = at;
        for (; n > INT_MAX; n -= INT_MAX) this->pbump(INT_MAX);
        this->pbump((int)n);
    }
    return streampos(at);
}

template class basic_streambuf<char>;
template class basic_streambuf<wchar_t>;
template class basic_stringbuf<char>;
template class basic_stringbuf<wchar_t>;

} // namespace __1
} // namespace std
