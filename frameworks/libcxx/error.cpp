/* <system_error>, the functions that throw on the library's behalf, and
 * the reference counts under shared_ptr. */
#include "std.h"

extern "C" [[noreturn]] void __cxa_bad_cast();
extern "C" int vfprintf(FILE *, const char *, va_list);

namespace std {
inline namespace __1 {

/* ---- throwing ---- */
void __throw_length_error(const char *what) { throw length_error(what); }
void __throw_out_of_range(const char *what) { throw out_of_range(what); }
void __throw_runtime_error(const char *what) { throw runtime_error(what); }
void __throw_bad_cast() { __cxa_bad_cast(); }
void __throw_system_error(int code, const char *what) { throw system_error(error_code(code, system_category()), what); }
void __libcpp_verbose_abort(const char *format, ...) {
    va_list args;
    va_start(args, format);
    vfprintf(stderr, format, args);
    va_end(args);
    abort();
}

/* ---- categories ---- */
error_category::error_category() noexcept {}
error_category::~error_category() noexcept {}
error_condition error_category::default_error_condition(int v) const noexcept { return error_condition(v, *this); }
bool error_category::equivalent(int code, const error_condition &c) const noexcept {
    error_condition mine = default_error_condition(code);
    return mine.category() == c.category() && mine.value() == c.value();
}
bool error_category::equivalent(const error_code &code, int condition) const noexcept {
    return *this == code.category() && code.value() == condition;
}
string error_condition::message() const { return __cat_->message(__val_); }
string error_code::message() const { return __cat_->message(__val_); }

static string describe(int v) {
    char text[256];
    int saved = errno;
    if (strerror_r(v, text, sizeof text)) snprintf(text, sizeof text, "Unknown error %d", v);
    errno = saved;
    return text;
}
enum { LAST_ERRNO = 106 }; /* ELAST */
struct generic_errors : error_category {
    const char *name() const noexcept override { return "generic"; }
    string message(int v) const override { return v > LAST_ERRNO ? "unspecified generic_category error" : describe(v); }
};
struct system_errors : error_category {
    const char *name() const noexcept override { return "system"; }
    string message(int v) const override { return v > LAST_ERRNO ? "unspecified system_category error" : describe(v); }
    error_condition default_error_condition(int v) const noexcept override {
        return v > LAST_ERRNO ? error_condition(v, *this) : error_condition(v, generic_category());
    }
};
struct iostream_errors : error_category {
    const char *name() const noexcept override { return "iostream"; }
    string message(int v) const override {
        return v == 1 ? "unspecified iostream_category error" : v > LAST_ERRNO ? "unspecified iostream_category error" : describe(v);
    }
};
struct future_errors : error_category {
    const char *name() const noexcept override { return "future"; }
    string message(int v) const override {
        switch (v) {
        case 1: return "The future has already been retrieved from the promise or packaged_task.";
        case 2: return "The state of the promise has already been set.";
        case 3: return "Operation not permitted on an object without an associated state.";
        case 4: return "The associated promise has been destructed prior to the associated state becoming ready.";
        }
        return "unspecified future_errc value\n";
    }
};
/* Kept past the end of the program, when other destructors still use them. */
template <class T> static const error_category &kept() {
    static const T *category = new T;
    return *category;
}
const error_category &generic_category() noexcept { return kept<generic_errors>(); }
const error_category &system_category() noexcept { return kept<system_errors>(); }
const error_category &iostream_category() noexcept { return kept<iostream_errors>(); }
const error_category &future_category() noexcept { return kept<future_errors>(); }

/* ---- system_error ---- */
string system_error::__init(const error_code &e, string what) {
    if (!e) return what;
    if (!what.empty()) what += ": ";
    return what += e.message();
}
system_error::system_error(error_code e, const string &what) : runtime_error(__init(e, what)), __ec_(e) {}
system_error::system_error(error_code e, const char *what) : runtime_error(__init(e, what)), __ec_(e) {}
system_error::system_error(error_code e) : runtime_error(__init(e, "")), __ec_(e) {}
system_error::system_error(int v, const error_category &c, const string &what) : system_error(error_code(v, c), what) {}
system_error::system_error(int v, const error_category &c, const char *what) : system_error(error_code(v, c), what) {}
system_error::system_error(int v, const error_category &c) : system_error(error_code(v, c)) {}
system_error::~system_error() noexcept {}

/* ---- shared ownership: a count of 0 means one owner ---- */
__shared_count::~__shared_count() {}
void __shared_count::__add_shared() noexcept { __atomic_add_fetch(&__shared_owners_, 1, __ATOMIC_RELAXED); }
bool __shared_count::__release_shared() noexcept {
    if (__atomic_sub_fetch(&__shared_owners_, 1, __ATOMIC_ACQ_REL) != -1) return false;
    __on_zero_shared();
    return true;
}
class __shared_weak_count : private __shared_count {
    long __shared_weak_owners_;
protected:
    virtual ~__shared_weak_count();
public:
    void __add_shared() noexcept;
    void __add_weak() noexcept;
    void __release_shared() noexcept;
    void __release_weak() noexcept;
    __shared_weak_count *lock() noexcept;
    virtual const void *__get_deleter(const type_info &) const noexcept;
private:
    virtual void __on_zero_shared_weak() noexcept = 0;
};
__shared_weak_count::~__shared_weak_count() {}
void __shared_weak_count::__add_shared() noexcept { __shared_count::__add_shared(); }
void __shared_weak_count::__add_weak() noexcept { __atomic_add_fetch(&__shared_weak_owners_, 1, __ATOMIC_RELAXED); }
void __shared_weak_count::__release_shared() noexcept {
    if (__shared_count::__release_shared()) __release_weak();
}
void __shared_weak_count::__release_weak() noexcept {
    /* the last owner cannot be raced: nobody else holds a reference */
    if (!__atomic_load_n(&__shared_weak_owners_, __ATOMIC_ACQUIRE) ||
        __atomic_sub_fetch(&__shared_weak_owners_, 1, __ATOMIC_ACQ_REL) == -1)
        __on_zero_shared_weak();
}
__shared_weak_count *__shared_weak_count::lock() noexcept {
    long owners = __atomic_load_n(&__shared_owners_, __ATOMIC_RELAXED);
    while (owners != -1)
        if (__atomic_compare_exchange_n(&__shared_owners_, &owners, owners + 1, true, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED)) return this;
    return nullptr;
}
const void *__shared_weak_count::__get_deleter(const type_info &) const noexcept { return nullptr; }

class bad_weak_ptr : public exception {
public:
    bad_weak_ptr() noexcept {}
    bad_weak_ptr(const bad_weak_ptr &) noexcept = default;
    ~bad_weak_ptr() noexcept override;
    const char *what() const noexcept override;
};
bad_weak_ptr::~bad_weak_ptr() noexcept {}
const char *bad_weak_ptr::what() const noexcept { return "bad_weak_ptr"; }

/* The locks behind atomic operations on shared_ptr. */
class __sp_mut {
    void *__lx_;
public:
    void lock() noexcept;
    void unlock() noexcept;
    constexpr explicit __sp_mut(void *p) noexcept : __lx_(p) {}
};
static pthread_mutex_t pointer_locks[16];
__attribute__((constructor(101))) static void init_pointer_locks() {
    for (pthread_mutex_t &m : pointer_locks) pthread_mutex_init(&m, nullptr);
}
void __sp_mut::lock() noexcept { pthread_mutex_lock(static_cast<pthread_mutex_t *>(__lx_)); }
void __sp_mut::unlock() noexcept { pthread_mutex_unlock(static_cast<pthread_mutex_t *>(__lx_)); }
__sp_mut &__get_sp_mut(const void *p) {
#define L(i) __sp_mut(&pointer_locks[i])
    static constinit __sp_mut table[16] = {L(0), L(1), L(2), L(3), L(4), L(5), L(6), L(7),
                                           L(8), L(9), L(10), L(11), L(12), L(13), L(14), L(15)};
#undef L
    return table[((uintptr_t)p >> 4) & 15];
}

} // namespace __1
} // namespace std
