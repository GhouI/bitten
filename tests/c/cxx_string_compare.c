#include "darwin.h"

struct guest_string { unsigned long storage[3]; };
extern void init(struct guest_string *, const char *, size_t)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm");
extern void destroy(struct guest_string *)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");
extern int compare(const struct guest_string *, const char *)
    __asm__("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEPKc");
extern int compare_range(const struct guest_string *, size_t, size_t, const char *)
    __asm__("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEmmPKc");
extern int compare_bytes(const struct guest_string *, size_t, size_t, const char *, size_t)
    __asm__("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEmmPKcm");

int main(void) {
    struct guest_string s;
    init(&s, "cat", 3);
    if (compare(&s, "cat") || compare(&s, "ca") <= 0 || compare(&s, "dog") >= 0) return 1;
    if (compare_range(&s, 1, 9, "at") || compare_range(&s, 3, 9, "")) return 2;
    destroy(&s);
    init(&s, "abcdefghijklmnopqrstuvwxy\0z", 27);
    if (compare_bytes(&s, 24, 91, "y\0z", 3)) return 3;
    if (compare_bytes(&s, 24, 91, "y\0a", 3) <= 0) return 4;
    destroy(&s);
    return 0;
}
