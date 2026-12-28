// std::future and std::promise of void, waiting on atomics, and the file
// status call under std::filesystem.
#include "ios.h"
extern "C" int mkdir(const char *, unsigned short);

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

namespace std {
inline namespace __1 {
class __assoc_sub_state;
class future_error : public logic_error {
    error_code code_;
public:
    ~future_error() noexcept override;
    const error_code &code() const noexcept { return code_; }
};
template <class T> class future;
template <> class future<void> {
    __assoc_sub_state *state;
public:
    explicit future(__assoc_sub_state *);
    ~future();
    void get();
};
template <class T> class promise;
template <> class promise<void> {
    __assoc_sub_state *state;
public:
    promise();
    ~promise();
    future<void> get_future();
    void set_value();
    void set_exception(exception_ptr);
};
long long __libcpp_atomic_monitor(const volatile void *);
void __libcpp_atomic_wait(const volatile void *, long long);
void __cxx_atomic_notify_all(const volatile void *);
inline namespace __fs {
namespace filesystem {
class path {
    string text;
public:
    path(const char *s) : text(s) {}
};
struct file_status {
    signed char type;
    unsigned perms;
    ~file_status() {}
};
file_status __status(const path &, error_code *);
}
}
}
}
using namespace std;

static int future_errc_of(void (*f)()) {
    try {
        f();
    } catch (const logic_error &e) {
        const future_error *fe = dynamic_cast<const future_error *>(&e);
        CHECK(fe && fe->code().category() == future_category() && e.what()[0]);
        return fe->code().value();
    }
    return 0;
}

static int done;
static void *finish(void *p) {
    usleep(20000);
    __atomic_store_n(&done, 1, __ATOMIC_SEQ_CST);
    static_cast<promise<void> *>(p)->set_value();
    return nullptr;
}
static void futures() {
    {
        promise<void> p;
        future<void> f = p.get_future();
        pthread_t t;
        CHECK(!pthread_create(&t, nullptr, finish, &p));
        f.get();
        CHECK(__atomic_load_n(&done, __ATOMIC_SEQ_CST) == 1);
        pthread_join(t, nullptr);
    }
    {
        promise<void> p;
        future<void> f = p.get_future();
        try {
            throw length_error("too long");
        } catch (...) {
            p.set_exception(current_exception());
        }
        try {
            f.get();
            CHECK(!"thrown");
        } catch (const length_error &e) {
            CHECK(string(e.what()) == "too long");
        }
    }
    CHECK(future_errc_of([] { promise<void> p; future<void> a = p.get_future(), b = p.get_future(); }) == 1);
    CHECK(future_errc_of([] { promise<void> p; p.set_value(); p.set_value(); }) == 2);
    CHECK(future_errc_of([] {
        promise<void> *p = new promise<void>;
        future<void> f = p->get_future();
        delete p;
        f.get();
    }) == 4);
}

static int flag;
static void *raise_flag(void *) {
    usleep(20000);
    __atomic_store_n(&flag, 1, __ATOMIC_SEQ_CST);
    __cxx_atomic_notify_all(&flag);
    return nullptr;
}
static void atomics() {
    pthread_t t;
    CHECK(!pthread_create(&t, nullptr, raise_flag, nullptr));
    for (;;) {
        long long seen = __libcpp_atomic_monitor(&flag);
        if (__atomic_load_n(&flag, __ATOMIC_SEQ_CST)) break;
        __libcpp_atomic_wait(&flag, seen);
    }
    pthread_join(t, nullptr);
}

static void status() {
    error_code e(1, generic_category());
    filesystem::file_status s = filesystem::__status("/", &e);
    CHECK(s.type == 2 && !e && (s.perms & 0500) == 0500);
    s = filesystem::__status("/dev/null", &e);
    CHECK(s.type == 5 && !e);
    s = filesystem::__status("/no/such/file", &e);
    CHECK(s.type == -1 && e.value() == ENOENT);
    s = filesystem::__status("/no/such/file", nullptr);
    CHECK(s.type == -1);
}

extern "C" int main() {
    futures();
    atomics();
    status();
    printf("lib future ok\n");
    return 0;
}
