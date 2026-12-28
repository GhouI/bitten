/* ios_base: state, formatting flags, callbacks and per-stream storage. */
#include "ios.h"

namespace std {
inline namespace __1 {

#define FLAG(kind, name) const ios_base::kind ios_base::name
FLAG(fmtflags, boolalpha); FLAG(fmtflags, dec); FLAG(fmtflags, fixed); FLAG(fmtflags, hex);
FLAG(fmtflags, internal); FLAG(fmtflags, left); FLAG(fmtflags, oct); FLAG(fmtflags, right);
FLAG(fmtflags, scientific); FLAG(fmtflags, showbase); FLAG(fmtflags, showpoint); FLAG(fmtflags, showpos);
FLAG(fmtflags, skipws); FLAG(fmtflags, unitbuf); FLAG(fmtflags, uppercase); FLAG(fmtflags, adjustfield);
FLAG(fmtflags, basefield); FLAG(fmtflags, floatfield);
FLAG(iostate, badbit); FLAG(iostate, eofbit); FLAG(iostate, failbit); FLAG(iostate, goodbit);
FLAG(openmode, app); FLAG(openmode, ate); FLAG(openmode, binary); FLAG(openmode, in);
FLAG(openmode, out); FLAG(openmode, trunc);

int ios_base::__xindex_;

/* ---- failure ---- */
ios_base::failure::failure(const string &s, const error_code &e) : system_error(e, s) {}
ios_base::failure::failure(const char *s, const error_code &e) : system_error(e, s) {}
ios_base::failure::~failure() noexcept {}

/* ---- construction and destruction ---- */
void ios_base::init(void *buffer) {
    __fmtflags_ = skipws | dec;
    __precision_ = 6;
    __width_ = 0;
    __rdbuf_ = buffer;
    __rdstate_ = buffer ? goodbit : badbit;
    __exceptions_ = goodbit;
    __fn_ = nullptr;
    __index_ = nullptr;
    __iarray_ = nullptr;
    __parray_ = nullptr;
    __event_size_ = __event_cap_ = __iarray_size_ = __iarray_cap_ = __parray_size_ = __parray_cap_ = 0;
    new (&__loc_) locale;
}
ios_base::~ios_base() {
    __call_callbacks(erase_event);
    reinterpret_cast<locale *>(&__loc_)->~locale();
    free(__fn_);
    free(__index_);
    free(__iarray_);
    free(__parray_);
}

/* ---- state ---- */
void ios_base::clear(iostate state) {
    __rdstate_ = __rdbuf_ ? state : state | badbit;
    if (__rdstate_ & __exceptions_) throw failure("ios_base::clear", error_code(1, iostream_category()));
}
/* Called in a catch block: the stream swallows the exception unless asked
 * to throw for the bit it sets. */
void ios_base::__set_badbit_and_consider_rethrow() {
    __rdstate_ |= badbit;
    if (__exceptions_ & badbit) throw;
}
void ios_base::__set_failbit_and_consider_rethrow() {
    __rdstate_ |= failbit;
    if (__exceptions_ & failbit) throw;
}

/* ---- locale ---- */
locale ios_base::imbue(const locale &l) {
    locale &mine = *reinterpret_cast<locale *>(&__loc_);
    locale old = mine;
    mine = l;
    __call_callbacks(imbue_event);
    return old;
}
locale ios_base::getloc() const { return *reinterpret_cast<const locale *>(&__loc_); }

/* ---- xalloc storage ---- */
int ios_base::xalloc() { return __atomic_fetch_add(&__xindex_, 1, __ATOMIC_RELAXED); }

template <class V> static bool grow(V *&array, size_t &cap, size_t need) {
    if (need <= cap) return true;
    size_t next = max(need, 2 * cap);
    V *p = static_cast<V *>(realloc(array, next * sizeof(V)));
    if (!p) return false;
    memset(static_cast<void *>(p + cap), 0, (next - cap) * sizeof(V));
    array = p;
    cap = next;
    return true;
}
long &ios_base::iword(int index) {
    size_t need = (size_t)index + 1;
    if (index < 0 || !grow(__iarray_, __iarray_cap_, need)) {
        setstate(badbit);
        static long error;
        return error = 0;
    }
    __iarray_size_ = max(__iarray_size_, need);
    return __iarray_[index];
}
void *&ios_base::pword(int index) {
    size_t need = (size_t)index + 1;
    if (index < 0 || !grow(__parray_, __parray_cap_, need)) {
        setstate(badbit);
        static void *error;
        return error = nullptr;
    }
    __parray_size_ = max(__parray_size_, need);
    return __parray_[index];
}

/* ---- callbacks ---- */
void ios_base::register_callback(event_callback f, int index) {
    size_t cap = __event_cap_;
    if (!grow(__fn_, cap, __event_size_ + 1) || !grow(__index_, __event_cap_, __event_size_ + 1)) {
        setstate(badbit);
        return;
    }
    __fn_[__event_size_] = f;
    __index_[__event_size_++] = index;
}
void ios_base::__call_callbacks(event e) {
    for (size_t i = __event_size_; i--;) __fn_[i](e, *this, __index_[i]);
}

/* ---- copying ---- */
template <class V> static V *duplicate(const V *array, size_t n) {
    if (!n) return nullptr;
    V *p = static_cast<V *>(malloc(n * sizeof(V)));
    if (!p) throw bad_alloc();
    memcpy(p, array, n * sizeof(V));
    return p;
}
void ios_base::copyfmt(const ios_base &r) {
    event_callback *fn = duplicate(r.__fn_, r.__event_size_);
    int *index = duplicate(r.__index_, r.__event_size_);
    long *longs = duplicate(r.__iarray_, r.__iarray_size_);
    void **pointers = duplicate(r.__parray_, r.__parray_size_);
    __fmtflags_ = r.__fmtflags_;
    __precision_ = r.__precision_;
    __width_ = r.__width_;
    *reinterpret_cast<locale *>(&__loc_) = *reinterpret_cast<const locale *>(&r.__loc_);
    free(__fn_);
    free(__index_);
    free(__iarray_);
    free(__parray_);
    __fn_ = fn;
    __index_ = index;
    __iarray_ = longs;
    __parray_ = pointers;
    __event_size_ = __event_cap_ = r.__event_size_;
    __iarray_size_ = __iarray_cap_ = r.__iarray_size_;
    __parray_size_ = __parray_cap_ = r.__parray_size_;
}
/* *this is raw memory: everything moves in but the buffer, which belongs to
 * the derived stream. */
void ios_base::move(ios_base &r) {
    init(nullptr);
    swap(r);
    r.__rdstate_ = r.__rdbuf_ ? goodbit : badbit;
}
void ios_base::swap(ios_base &r) noexcept {
    __1::swap(__fmtflags_, r.__fmtflags_);
    __1::swap(__precision_, r.__precision_);
    __1::swap(__width_, r.__width_);
    __1::swap(__rdstate_, r.__rdstate_);
    __1::swap(__exceptions_, r.__exceptions_);
    __1::swap(__loc_, r.__loc_);
    __1::swap(__fn_, r.__fn_);
    __1::swap(__index_, r.__index_);
    __1::swap(__event_size_, r.__event_size_);
    __1::swap(__event_cap_, r.__event_cap_);
    __1::swap(__iarray_, r.__iarray_);
    __1::swap(__iarray_size_, r.__iarray_size_);
    __1::swap(__iarray_cap_, r.__iarray_cap_);
    __1::swap(__parray_, r.__parray_);
    __1::swap(__parray_size_, r.__parray_size_);
    __1::swap(__parray_cap_, r.__parray_cap_);
}

} // namespace __1
} // namespace std
