/* Synthetic Darwin libc++ ios_base storage with a guard after the object. */
#include "darwin.h"

extern void init(void *, void *) __asm__("__ZNSt3__18ios_base4initEPv");
extern long *iword(void *, int) __asm__("__ZNSt3__18ios_base5iwordEi");
extern void **pword(void *, int) __asm__("__ZNSt3__18ios_base5pwordEi");
extern void destroy(void *) __asm__("__ZNSt3__18ios_baseD2Ev");

int main(void) {
    unsigned long a[18] = {0}, b[18] = {0};
    a[17] = 0x1234;
    b[17] = 0x5678;
    init(a, a);
    init(b, b);
    if (*iword(a, 5) || *pword(a, 5)) return 1;
    *iword(a, 5) = 42;
    *pword(a, 5) = b;
    if (*iword(a, 40) || *pword(a, 40)) return 2;
    if (*iword(a, 5) != 42 || *pword(a, 5) != b) return 3;
    if (*iword(b, 5) || *pword(b, 5)) return 4;
    destroy(a);
    destroy(b);
    init(a, a);
    if (*iword(a, 5) || *pword(a, 5)) return 5;
    destroy(a);
    return a[17] != 0x1234 || b[17] != 0x5678;
}
