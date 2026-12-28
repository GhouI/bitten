/* Arrays whose elements need constructing: the Itanium C++ ABI's
 * __cxa_vec_* functions. A "cookie" before the first element holds the
 * element count, for delete[]. */
#include "std.h"

typedef void *(*constructor)(void *);
typedef void (*destructor)(void *);
typedef void *(*allocate)(size_t);
typedef void (*release)(void *);
typedef void (*sized_release)(void *, size_t);
extern "C" {
[[noreturn]] void __cxa_throw_bad_array_new_length(void);

/* Destroys from the last element back. When one throws, the rest are still
 * destroyed, and the exception goes on. */
void __cxa_vec_dtor(void *array, size_t count, size_t size, destructor destroy) {
    if (!destroy) return;
    size_t i = count;
    try {
        while (i) destroy((char *)array + --i * size);
    } catch (...) {
        try {
            while (i) destroy((char *)array + --i * size);
        } catch (...) {
            std::terminate();
        }
        throw;
    }
}
/* The same while an exception is already on its way. */
void __cxa_vec_cleanup(void *array, size_t count, size_t size, destructor destroy) noexcept {
    if (destroy)
        while (count) destroy((char *)array + --count * size);
}
void __cxa_vec_ctor(void *array, size_t count, size_t size, constructor construct, destructor destroy) {
    if (!construct) return;
    size_t i = 0;
    try {
        for (; i < count; i++) construct((char *)array + i * size);
    } catch (...) {
        __cxa_vec_cleanup(array, i, size, destroy);
        throw;
    }
}
void __cxa_vec_cctor(void *to, void *from, size_t count, size_t size, void (*copy)(void *, void *), destructor destroy) {
    if (!copy) return;
    size_t i = 0;
    try {
        for (; i < count; i++) copy((char *)to + i * size, (char *)from + i * size);
    } catch (...) {
        __cxa_vec_cleanup(to, i, size, destroy);
        throw;
    }
}

}
template <class Free> static void *make(size_t count, size_t size, size_t cookie, constructor construct, destructor destroy,
                                        allocate get, Free give_back) {
    size_t bytes;
    if (__builtin_mul_overflow(count, size, &bytes) || __builtin_add_overflow(bytes, cookie, &bytes))
        __cxa_throw_bad_array_new_length();
    char *block = (char *)get(bytes);
    if (!block) return nullptr;
    char *array = block + cookie;
    if (cookie) ((size_t *)array)[-1] = count;
    try {
        __cxa_vec_ctor(array, count, size, construct, destroy);
    } catch (...) {
        give_back(block, bytes);
        throw;
    }
    return array;
}
template <class Free> static void destroy_all(void *array, size_t size, size_t cookie, destructor destroy, Free give_back) {
    if (!array) return;
    char *block = (char *)array - cookie;
    size_t count = cookie ? ((size_t *)array)[-1] : 0;
    try {
        __cxa_vec_dtor(array, count, size, destroy);
    } catch (...) {
        give_back(block, count * size + cookie);
        throw;
    }
    give_back(block, count * size + cookie);
}
extern "C" {
void *__cxa_vec_new2(size_t count, size_t size, size_t cookie, constructor construct, destructor destroy, allocate get, release give_back) {
    return make(count, size, cookie, construct, destroy, get, [=](void *p, size_t) { give_back(p); });
}
void *__cxa_vec_new3(size_t count, size_t size, size_t cookie, constructor construct, destructor destroy, allocate get, sized_release give_back) {
    return make(count, size, cookie, construct, destroy, get, [=](void *p, size_t n) { give_back(p, n); });
}
void *__cxa_vec_new(size_t count, size_t size, size_t cookie, constructor construct, destructor destroy) {
    return __cxa_vec_new2(count, size, cookie, construct, destroy, ::operator new[], ::operator delete[]);
}

void __cxa_vec_delete2(void *array, size_t size, size_t cookie, destructor destroy, release give_back) {
    destroy_all(array, size, cookie, destroy, [=](void *p, size_t) { give_back(p); });
}
void __cxa_vec_delete3(void *array, size_t size, size_t cookie, destructor destroy, sized_release give_back) {
    destroy_all(array, size, cookie, destroy, [=](void *p, size_t n) { give_back(p, n); });
}
void __cxa_vec_delete(void *array, size_t size, size_t cookie, destructor destroy) {
    __cxa_vec_delete2(array, size, cookie, destroy, ::operator delete[]);
}
}
