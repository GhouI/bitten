/* An ABI v1 libc++ short string and its hidden result argument. */
#include "darwin.h"

struct short_string {
    unsigned char size_tag;
    char data[23];
};

extern struct short_string from_int(int) __asm__("__ZNSt3__19to_stringEi");
extern struct short_string from_uint(unsigned) __asm__("__ZNSt3__19to_stringEj");
extern struct short_string from_long(long) __asm__("__ZNSt3__19to_stringEl");
extern struct short_string from_ulong(unsigned long) __asm__("__ZNSt3__19to_stringEm");
extern struct short_string from_longlong(long long) __asm__("__ZNSt3__19to_stringEx");
extern struct short_string from_ulonglong(unsigned long long) __asm__("__ZNSt3__19to_stringEy");

static int equal(struct short_string got, const char *expected) {
    return got.size_tag == strlen(expected) * 2 && !strcmp(got.data, expected);
}

int main(void) {
    return !equal(from_int(-2147483647 - 1), "-2147483648") ||
        !equal(from_uint(4294967295U), "4294967295") ||
        !equal(from_long(-9223372036854775807L - 1), "-9223372036854775808") ||
        !equal(from_ulong(18446744073709551615UL), "18446744073709551615") ||
        !equal(from_longlong(-1), "-1") ||
        !equal(from_ulonglong(0), "0");
}
