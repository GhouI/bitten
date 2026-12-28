// C++ exceptions through compiler-generated Mach-O unwind tables: compact
// encodings for every frame shape, DWARF fallbacks, cleanups, handler
// matching, rethrow, exception_ptr, noexcept, and host frames in between.
extern "C" {
int printf(const char *, ...);
void exit(int);
void _exit(int);
void qsort(void *, unsigned long, unsigned long, int (*)(const void *, const void *));
int strcmp(const char *, const char *);
int fork();
int waitpid(int, int *, int);
int pthread_create(void **, const void *, void *(*)(void *), void *);
int pthread_join(void *, void **);
}
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

namespace std {
class exception {
public:
    exception() noexcept {}
    virtual ~exception() noexcept;
    virtual const char *what() const noexcept;
};
class bad_alloc : public exception {
public:
    ~bad_alloc() noexcept override;
    const char *what() const noexcept override;
};
class bad_cast : public exception {
public:
    ~bad_cast() noexcept override;
    const char *what() const noexcept override;
};
class logic_error : public exception {
    const char *text;
public:
    explicit logic_error(const char *);
    logic_error(const logic_error &) noexcept;
    ~logic_error() noexcept override;
    const char *what() const noexcept override;
};
class out_of_range : public logic_error {
public:
    explicit out_of_range(const char *s) : logic_error(s) {}
    ~out_of_range() noexcept override;
};
class runtime_error : public exception {
    const char *text;
public:
    explicit runtime_error(const char *);
    runtime_error(const runtime_error &) noexcept;
    ~runtime_error() noexcept override;
    const char *what() const noexcept override;
};
class exception_ptr {
    void *p;
public:
    exception_ptr() noexcept : p() {}
    exception_ptr(const exception_ptr &) noexcept;
    exception_ptr &operator=(const exception_ptr &) noexcept;
    ~exception_ptr() noexcept;
    explicit operator bool() const noexcept { return p; }
};
exception_ptr current_exception() noexcept;
[[noreturn]] void rethrow_exception(exception_ptr);
int uncaught_exceptions() noexcept;
typedef void (*terminate_handler)();
terminate_handler set_terminate(terminate_handler) noexcept;
}

static int live;
struct Guard {
    int *order, id;
    static int next;
    Guard(int *o, int i) : order(o), id(i) { live++; }
    ~Guard() { live--; if (order) order[next++] = id; }
};
int Guard::next;

__attribute__((noinline)) static void thrower(int n) {
    if (n == 1) throw 42;
    if (n == 2) throw std::runtime_error("two");
    if (n == 3) throw std::out_of_range("three");
    if (n == 4) throw "four";
}

// Every callee-saved register live across the call, with a frame pointer.
__attribute__((noinline)) static long registers(long a, long b, long c, long d, long e, int n) {
    long x = a * 3, y = b * 5, z = c * 7, w = d * 11, v = e * 13;
    try { thrower(n); } catch (int i) { x += i; }
    return x + y + z + w + v;
}
// Without a frame pointer, small and larger than a compact encoding holds.
__attribute__((noinline)) static int frameless(int n, volatile int *sink) {
    thrower(n);
    return *sink;
}
template <int Size> __attribute__((noinline)) static void big(int n) {
    volatile char buffer[Size];
    buffer[0] = 1;
    buffer[Size - 1] = (char)n;
    thrower(n);
    CHECK(buffer[0] == 1 && buffer[Size - 1] == (char)n);
}
__attribute__((noinline)) static void aligned_frame(int n) {
    alignas(64) volatile char buffer[64];
    buffer[n] = 1;
    Guard g(nullptr, 0);
    thrower(n);
    CHECK(buffer[n] == 1);
}
__attribute__((noinline)) static void dynamic_frame(int n, int size) {
    volatile char *p = (volatile char *)__builtin_alloca(size);
    p[size - 1] = 1;
    Guard g(nullptr, 0);
    thrower(n);
}
template <typename F> static int catches_int(F f) {
    try { f(); } catch (int i) { return i; }
    return 0;
}

struct A { virtual ~A() {} int a = 1; };
struct B { virtual ~B() {} int b = 2; };
struct C : A, B { int c = 3; };
struct D : private A {};
struct V1 : virtual A {};
struct V2 : virtual A {};
struct V : V1, V2 { V() { a = 9; } };

static int compare(const void *a, const void *b) {
    if (*(const int *)a == 3 || *(const int *)b == 3) throw 7;
    return *(const int *)a - *(const int *)b;
}
static void *thread_main(void *) {
    int sum = 0;
    for (int i = 0; i < 1000; i++) sum += catches_int([] { thrower(1); });
    return (void *)(long)sum;
}
static int status_of(void (*f)()) {
    int pid = fork();
    if (!pid) { f(); _exit(0); }
    int status = 0;
    waitpid(pid, &status, 0);
    return status;
}
static void must_not_throw() noexcept { thrower(1); }

static int thrown_in_constructor() {
    struct Member { ~Member() { live--; } Member() { live++; } };
    struct Whole { Member m; Whole() { thrower(1); } };
    try { Whole w; } catch (int) { return live; }
    return -1;
}

extern "C" int main() {
    // cleanups run innermost first, before the handler
    int order[4] = {0};
    try {
        Guard one(order, 1);
        Guard two(order, 2);
        thrower(1);
        CHECK(false);
    } catch (int i) {
        CHECK(i == 42 && live == 0 && order[0] == 2 && order[1] == 1);
    }

    CHECK(registers(1, 2, 3, 4, 5, 1) == 3 + 10 + 21 + 44 + 65 + 42);
    CHECK(registers(1, 2, 3, 4, 5, 0) == 3 + 10 + 21 + 44 + 65);
    volatile int sink = 5;
    CHECK(catches_int([&] { frameless(1, &sink); }) == 42);
    CHECK(catches_int([] { big<100>(1); }) == 42);
    CHECK(catches_int([] { big<6000>(1); }) == 42);
    CHECK(catches_int([] { big<200000>(1); }) == 42);
    CHECK(catches_int([] { aligned_frame(1); }) == 42);
    CHECK(catches_int([] { dynamic_frame(1, 333); }) == 42);
    CHECK(live == 0 && thrown_in_constructor() == 0);

    // matching: bases, first clause wins, mismatches pass through
    try { thrower(3); } catch (std::runtime_error &) { CHECK(false); } catch (std::logic_error &e) {
        CHECK(!strcmp(e.what(), "three"));
    }
    try { try { thrower(2); } catch (std::logic_error &) { CHECK(false); } } catch (std::exception &e) {
        CHECK(!strcmp(e.what(), "two"));
    }
    try { throw C(); } catch (B &b) { CHECK(b.b == 2); }
    try { throw C(); } catch (B b) { CHECK(b.b == 2); }
    try { throw V(); } catch (A &a) { CHECK(a.a == 9); }
    try { throw D(); } catch (A &) { CHECK(false); } catch (D &) {}

    // pointers: derived to base, added const, void *, nullptr
    static C object;
    try { throw &object; } catch (B *b) { CHECK(b == &object && b->b == 2); }
    try { throw &object; } catch (const void *p) { CHECK(p == &object); }
    try { throw (const C *)&object; } catch (C *) { CHECK(false); } catch (const A *a) { CHECK(a == &object); }
    try { throw nullptr; } catch (A *a) { CHECK(!a); }
    try { thrower(4); } catch (char *) { CHECK(false); } catch (const char *s) { CHECK(!strcmp(s, "four")); }

    // rethrow, nested handlers
    int steps = 0;
    try {
        try { thrower(1); } catch (int &i) {
            i = 43;
            try { thrower(2); } catch (...) { steps++; }
            throw;
        }
    } catch (int i) { CHECK(i == 43); steps++; }
    CHECK(steps == 2 && std::uncaught_exceptions() == 0);

    // exception_ptr outlives the handler and can be thrown more than once
    std::exception_ptr saved;
    CHECK(!std::current_exception());
    try { thrower(2); } catch (...) { saved = std::current_exception(); }
    for (int i = 0; i < 2; i++) {
        try { std::rethrow_exception(saved); } catch (std::exception &e) { CHECK(!strcmp(e.what(), "two")); steps++; }
    }
    CHECK(steps == 4);

    // through the host's qsort, and from the library itself
    int values[] = {5, 3, 1, 4};
    CHECK(catches_int([&] { qsort(values, 4, sizeof(int), compare); }) == 7);
    try { (void)dynamic_cast<C &>(static_cast<A &>(*new A)); CHECK(false); } catch (std::bad_cast &e) {
        CHECK(!strcmp(e.what(), "std::bad_cast"));
    }
    try { (void)::operator new(~0ul >> 1); CHECK(false); } catch (std::bad_alloc &e) {
        CHECK(!strcmp(e.what(), "std::bad_alloc"));
    }

    void *threads[4], *result;
    for (void *&t : threads) CHECK(!pthread_create(&t, nullptr, thread_main, nullptr));
    for (void *t : threads) CHECK(!pthread_join(t, &result) && result == (void *)42000l);

    // no handler, and a throw out of noexcept: terminate, which aborts
    CHECK((status_of([] { std::set_terminate([] { _exit(3); }); must_not_throw(); }) >> 8) == 3);
    CHECK((status_of([] { std::set_terminate([] { _exit(4); }); thrower(1); }) >> 8) == 4);
    CHECK((status_of([] {
        std::set_terminate([] {
            try { std::rethrow_exception(std::current_exception()); } catch (std::exception &e) {
                _exit(strcmp(e.what(), "two") ? 1 : 5);
            }
        });
        thrower(2);
    }) >> 8) == 5);
    CHECK(live == 0);
    printf("exceptions ok\n");
    return 0;
}
