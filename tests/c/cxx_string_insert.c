#include "darwin.h"

union guest_string {
    struct { unsigned char size_tag; char data[23]; } shorter;
    struct { unsigned long capacity, length; char *data; } longer;
};
extern void init(union guest_string *, const char *, size_t)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm");
extern union guest_string *insert(union guest_string *, size_t, const char *)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKc");
extern void destroy(union guest_string *)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");

int main(void) {
    union guest_string s;
    init(&s, "ac", 2);
    if (insert(&s, 1, "b") != &s || strcmp(s.shorter.data, "abc")) return 1;
    if (insert(&s, 3, s.shorter.data) != &s || strcmp(s.shorter.data, "abcabc")) return 2;
    insert(&s, 0, "01234567890123456789");
    if (!(s.shorter.size_tag & 1) || s.longer.length != 26 ||
        strcmp(s.longer.data, "01234567890123456789abcabc")) return 3;
    destroy(&s);
    return 0;
}
