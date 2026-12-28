/* std::mutex, std::unique_lock and std::condition_variable, as the library
 * itself uses them. */
#ifndef BITTEN_LIBCXX_MUTEX_H
#define BITTEN_LIBCXX_MUTEX_H
#include "std.h"

namespace std {
inline namespace __1 {

/* ---- <mutex>, <condition_variable>: src/frameworks/cxx/new.c ---- */
class mutex {
    pthread_mutex_t __m_ = PTHREAD_MUTEX_INITIALIZER;
public:
    constexpr mutex() = default;
    ~mutex() noexcept;
    void lock();
    bool try_lock() noexcept;
    void unlock() noexcept;
};
template <class M> class unique_lock {
    M *__m_;
    bool __owns_;
public:
    explicit unique_lock(M &m) : __m_(&m), __owns_(true) { m.lock(); }
    unique_lock(const unique_lock &) = delete;
    ~unique_lock() { if (__owns_) __m_->unlock(); }
    void unlock() { __m_->unlock(); __owns_ = false; }
};
class condition_variable {
    pthread_cond_t __cv_ = PTHREAD_COND_INITIALIZER;
public:
    constexpr condition_variable() = default;
    ~condition_variable();
    void notify_one() noexcept;
    void notify_all() noexcept;
    void wait(unique_lock<mutex> &) noexcept;
};

} // namespace __1
} // namespace std

#endif
