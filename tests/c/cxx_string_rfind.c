#include "darwin.h"

struct guest_string { unsigned long storage[3]; };
extern void init(struct guest_string *, const char *, size_t)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm");
extern void destroy(struct guest_string *)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");
extern size_t rfind(const struct guest_string *, char, size_t)
    __asm__("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5rfindEcm");

int main(void) {
    struct guest_string s;
    size_t npos = (size_t)-1;
    init(&s, "abcab\0a", 7);
    if (rfind(&s, 'a', npos) != 6 || rfind(&s, 'a', 5) != 3 ||
        rfind(&s, 'a', 0) || rfind(&s, '\0', npos) != 5 ||
        rfind(&s, 'q', npos) != npos) return 1;
    destroy(&s);
    init(&s, "", 0);
    if (rfind(&s, '\0', npos) != npos) return 2;
    destroy(&s);
    return 0;
}
