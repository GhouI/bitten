/* Breakpad, bundled with VLC, imports libc++'s const string::at. */
#include "darwin.h"

struct string { unsigned long slots[3]; };
void string_init(struct string *, const char *, size_t)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm");
void string_destroy(struct string *)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");
const char *string_at_const(const struct string *, size_t)
    __asm__("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE2atEm");
char *string_at(struct string *, size_t)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE2atEm");

int main(int argc, char **argv) {
    struct string s;
    string_init(&s, "abc", 3);
    CHECK(*string_at_const(&s, 1) == 'b');
    *string_at(&s, 1) = 'x';
    CHECK(*string_at_const(&s, 1) == 'x');
    if (argc > 1) return *string_at_const(&s, 3);
    string_destroy(&s);

    const char long_data[] = "012345678901234567890123456789";
    string_init(&s, long_data, sizeof long_data - 1);
    CHECK(*string_at_const(&s, 24) == '4');
    *string_at(&s, 29) = 'y';
    CHECK(*string_at_const(&s, 29) == 'y');
    string_destroy(&s);
    return 0;
}
