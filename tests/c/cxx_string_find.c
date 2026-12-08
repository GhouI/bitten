#include "darwin.h"

typedef union {
    struct { uint64_t capacity, size; const char *bytes; } l;
    struct { uint8_t size_tag; char bytes[23]; } s;
} String;
size_t find(const String *, char, size_t)
    __asm__("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE4findEcm");
int main(void) {
    const String sample = {.s = {8, {'A', 0, 'B', 'A', 0}}};
    CHECK(find(&sample, 'A', 0) == 0);
    CHECK(find(&sample, 'A', 1) == 3);
    CHECK(find(&sample, 0, 0) == 1);
    CHECK(find(&sample, 0, 2) == (size_t)-1); /* not the terminator */
    CHECK(find(&sample, 'A', 4) == (size_t)-1);
    CHECK(find(&sample, 'A', (size_t)-1) == (size_t)-1);
    const String heap = {.l = {33, 26, "abcdefghijklmnopqrstuvwxyz"}};
    CHECK(find(&heap, 'z', 24) == 25);
    puts("libc++ string find ok");
    return 0;
}
