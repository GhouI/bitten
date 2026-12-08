/* Breakpad in the VLC DMG uses the repeat-character overload. */
#include "darwin.h"

struct string {
    union {
        struct { uint64_t capacity, size; char *data; } long_form;
        struct { unsigned char tag; char data[23]; } short_form;
    } u;
};
void string_init(struct string *, const char *, size_t)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm");
void string_destroy(struct string *)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");
struct string *append_fill(struct string *, size_t, char)
    __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEmc");

int main(void) {
    struct string s;
    string_init(&s, "abc", 3);
    CHECK(append_fill(&s, 0, 'x') == &s);
    CHECK(append_fill(&s, 2, 'x') == &s);
    CHECK(s.u.short_form.tag == 10 && !memcmp(s.u.short_form.data, "abcxx", 6));
    CHECK(append_fill(&s, 30, 0) == &s);
    CHECK((s.u.long_form.capacity & 1) == 1 && s.u.long_form.size == 35);
    CHECK(!memcmp(s.u.long_form.data, "abcxx", 5));
    for (unsigned n = 5; n <= 35; n++) CHECK(s.u.long_form.data[n] == 0);
    CHECK(append_fill(&s, 1, 'y') == &s);
    CHECK(s.u.long_form.size == 36 && s.u.long_form.data[35] == 'y' && s.u.long_form.data[36] == 0);
    string_destroy(&s);
    return 0;
}
