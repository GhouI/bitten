/* <future>, and waiting on atomics.
 *
 * std::promise and std::future share an __assoc_sub_state; the versions for a
 * type T are templates in the program, which derive from it. */
#include "mutex.h"

namespace std {
inline namespace __1 {

/* ---- <future> ---- */
enum class future_errc { future_already_retrieved = 1, promise_already_satisfied, no_state, broken_promise };
class future_error : public logic_error {
    error_code __ec_;
public:
    explicit future_error(error_code);
    ~future_error() noexcept override;
};
future_error::future_error(error_code e) : logic_error(e.message()), __ec_(e) {}
future_error::~future_error() noexcept {}

[[noreturn]] static void fail(future_errc e) { throw future_error(error_code((int)e, future_category())); }

class __assoc_sub_state : public __shared_count {
protected:
    exception_ptr __exception_;
    mutable mutex __mut_;
    mutable condition_variable __cv_;
    unsigned __state_ = 0;
    void __on_zero_shared() noexcept override;
    void __sub_wait(unique_lock<mutex> &);
    void check_unset() const;
public:
    enum { __constructed = 1, __future_attached = 2, ready = 4, deferred = 8 };
    bool __has_value() const { return (__state_ & __constructed) || __exception_; }
    void __attach_future();
    void set_value();
    void set_exception(exception_ptr);
    void __make_ready();
    void copy();
    void wait();
    virtual void __execute();
};
void __assoc_sub_state::__on_zero_shared() noexcept { delete this; }
void __assoc_sub_state::check_unset() const {
    if (__has_value()) fail(future_errc::promise_already_satisfied);
}
void __assoc_sub_state::__attach_future() {
    unique_lock<mutex> lock(__mut_);
    if (__state_ & __future_attached) fail(future_errc::future_already_retrieved);
    __add_shared();
    __state_ |= __future_attached;
}
void __assoc_sub_state::set_value() {
    unique_lock<mutex> lock(__mut_);
    check_unset();
    __state_ |= __constructed | ready;
    __cv_.notify_all();
}
void __assoc_sub_state::set_exception(exception_ptr p) {
    unique_lock<mutex> lock(__mut_);
    check_unset();
    __exception_ = p;
    __state_ |= ready;
    __cv_.notify_all();
}
void __assoc_sub_state::__make_ready() {
    unique_lock<mutex> lock(__mut_);
    __state_ |= ready;
    __cv_.notify_all();
}
void __assoc_sub_state::__sub_wait(unique_lock<mutex> &lock) {
    if (__state_ & ready) return;
    if (__state_ & deferred) {
        __state_ &= ~deferred;
        lock.unlock(); /* __execute() stores the result under __mut_ */
        __execute();
    } else {
        while (!(__state_ & ready)) __cv_.wait(lock);
    }
}
void __assoc_sub_state::wait() {
    unique_lock<mutex> lock(__mut_);
    __sub_wait(lock);
}
void __assoc_sub_state::copy() {
    unique_lock<mutex> lock(__mut_);
    __sub_wait(lock);
    if (__exception_) rethrow_exception(__exception_);
}
void __assoc_sub_state::__execute() { fail(future_errc::no_state); }

template <class T> class future;
template <> class future<void> {
    __assoc_sub_state *__state_;
public:
    explicit future(__assoc_sub_state *);
    ~future();
    void get();
};
future<void>::future(__assoc_sub_state *s) : __state_(s) { s->__attach_future(); }
future<void>::~future() { if (__state_) __state_->__release_shared(); }
void future<void>::get() {
    struct owner {
        __assoc_sub_state *s;
        ~owner() { s->__release_shared(); }
    } state{__state_};
    __state_ = nullptr;
    state.s->copy();
}

template <class T> class shared_future;
template <> class shared_future<void> {
    __assoc_sub_state *__state_;
public:
    ~shared_future();
    shared_future &operator=(const shared_future &);
};
shared_future<void>::~shared_future() { if (__state_) __state_->__release_shared(); }
shared_future<void> &shared_future<void>::operator=(const shared_future &o) {
    if (o.__state_) o.__state_->__add_shared();
    if (__state_) __state_->__release_shared();
    __state_ = o.__state_;
    return *this;
}

template <class T> class promise;
template <> class promise<void> {
    __assoc_sub_state *__state_;
    __assoc_sub_state *state() const {
        if (!__state_) fail(future_errc::no_state);
        return __state_;
    }
public:
    promise();
    ~promise();
    future<void> get_future();
    void set_value();
    void set_exception(exception_ptr);
};
promise<void>::promise() : __state_(new __assoc_sub_state) {}
promise<void>::~promise() {
    if (!__state_) return;
    if (!__state_->__has_value() && __state_->use_count() > 1) {
        try {
            fail(future_errc::broken_promise);
        } catch (...) {
            __state_->set_exception(current_exception());
        }
    }
    __state_->__release_shared();
}
future<void> promise<void>::get_future() { return future<void>(state()); }
void promise<void>::set_value() { state()->set_value(); }
void promise<void>::set_exception(exception_ptr p) { state()->set_exception(p); }

/* ---- <atomic>: wait and notify on a value of any size ----
 * A program reads the monitor, checks the value, and sleeps only while the
 * monitor is unchanged. Addresses share a table, so a notification wakes every
 * thread that waits on its entry, and each checks its value again. */
static struct contention {
    pthread_mutex_t lock;
    pthread_cond_t changed;
    long long monitor, waiting;
} contentions[64];
__attribute__((constructor(101))) static void init_contentions() {
    for (contention &c : contentions) {
        pthread_mutex_init(&c.lock, nullptr);
        pthread_cond_init(&c.changed, nullptr);
    }
}
static contention &contention_of(const volatile void *p) {
    uintptr_t a = (uintptr_t)p;
    return contentions[(a >> 3 ^ a >> 9) & 63];
}
long long __libcpp_atomic_monitor(const volatile void *p) {
    return __atomic_load_n(&contention_of(p).monitor, __ATOMIC_SEQ_CST);
}
void __libcpp_atomic_wait(const volatile void *p, long long seen) {
    contention &c = contention_of(p);
    pthread_mutex_lock(&c.lock);
    __atomic_add_fetch(&c.waiting, 1, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&c.monitor, __ATOMIC_SEQ_CST) == seen) pthread_cond_wait(&c.changed, &c.lock);
    __atomic_sub_fetch(&c.waiting, 1, __ATOMIC_SEQ_CST);
    pthread_mutex_unlock(&c.lock);
}
void __cxx_atomic_notify_all(const volatile void *p) {
    contention &c = contention_of(p);
    __atomic_add_fetch(&c.monitor, 1, __ATOMIC_SEQ_CST);
    if (!__atomic_load_n(&c.waiting, __ATOMIC_SEQ_CST)) return;
    pthread_mutex_lock(&c.lock);
    pthread_cond_broadcast(&c.changed);
    pthread_mutex_unlock(&c.lock);
}
void __cxx_atomic_notify_one(const volatile void *p) { __cxx_atomic_notify_all(p); }

} // namespace __1
} // namespace std
