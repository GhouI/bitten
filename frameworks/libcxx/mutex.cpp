/* std::timed_mutex and std::recursive_timed_mutex: a flag or a count under a
 * mutex. Waiting with a time limit is a template in the program, on the same
 * condition variable. Also the placeholders of std::bind. */
#include "mutex.h"

namespace std {
inline namespace __1 {

class timed_mutex {
    mutex __m_;
    condition_variable __cv_;
    bool __locked_;
public:
    timed_mutex();
    ~timed_mutex();
    void lock();
    bool try_lock() noexcept;
    void unlock() noexcept;
};
timed_mutex::timed_mutex() : __locked_(false) {}
timed_mutex::~timed_mutex() { unique_lock<mutex> wait_for_unlock(__m_); }
void timed_mutex::lock() {
    unique_lock<mutex> l(__m_);
    while (__locked_) __cv_.wait(l);
    __locked_ = true;
}
bool timed_mutex::try_lock() noexcept {
    unique_lock<mutex> l(__m_);
    if (__locked_) return false;
    return __locked_ = true;
}
void timed_mutex::unlock() noexcept {
    unique_lock<mutex> l(__m_);
    __locked_ = false;
    l.unlock();
    __cv_.notify_one();
}

class recursive_timed_mutex {
    mutex __m_;
    condition_variable __cv_;
    size_t __count_;
    pthread_t __id_;
    bool __mine() const { return __count_ && pthread_equal(__id_, pthread_self()); }
public:
    recursive_timed_mutex();
    ~recursive_timed_mutex();
    void lock();
    bool try_lock() noexcept;
    void unlock() noexcept;
};
recursive_timed_mutex::recursive_timed_mutex() : __count_(0), __id_() {}
recursive_timed_mutex::~recursive_timed_mutex() { unique_lock<mutex> wait_for_unlock(__m_); }
void recursive_timed_mutex::lock() {
    unique_lock<mutex> l(__m_);
    if (!__mine()) {
        while (__count_) __cv_.wait(l);
        __id_ = pthread_self();
    } else if (__count_ == (size_t)-1) {
        __throw_system_error(EAGAIN, "recursive_timed_mutex lock limit reached");
    }
    ++__count_;
}
bool recursive_timed_mutex::try_lock() noexcept {
    unique_lock<mutex> l(__m_);
    if ((__count_ && !__mine()) || __count_ == (size_t)-1) return false;
    __id_ = pthread_self();
    ++__count_;
    return true;
}
void recursive_timed_mutex::unlock() noexcept {
    unique_lock<mutex> l(__m_);
    if (--__count_) return;
    __id_ = pthread_t();
    l.unlock();
    __cv_.notify_one();
}

template <int N> struct __ph {};
namespace placeholders {
#define PLACEHOLDER(n) extern const __ph<n> _##n; constexpr __ph<n> _##n{};
PLACEHOLDER(1) PLACEHOLDER(2) PLACEHOLDER(3) PLACEHOLDER(4) PLACEHOLDER(5)
PLACEHOLDER(6) PLACEHOLDER(7) PLACEHOLDER(8) PLACEHOLDER(9) PLACEHOLDER(10)
#undef PLACEHOLDER
}

} // namespace __1
} // namespace std
