#include "darwin.h"
struct streambuf { void **vtable; };
struct ios {
    void *vtable;
    unsigned flags, padding;
    long precision, width;
    unsigned state, exceptions;
    struct streambuf *rdbuf;
    void *locale;
    void *abi_tail[11];
    int fill;
};
struct stream { const unsigned long *vtable; struct ios ios; };

extern void *insert_double(void *, double)
    __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEd");
extern void *insert_float(void *, float)
    __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEf");
static char output[64];
static size_t used;
static long emit(void *sb, const char *data, long n) {
    (void)sb;
    if (used + (size_t)n >= sizeof(output)) return 0;
    memcpy(output + used, data, (size_t)n);
    used += (size_t)n;
    output[used] = 0;
    return n;
}
int main(void) {
    static const unsigned long stream_vtable[4] = {8};
    void *buf_vtable[13] = {0};
    buf_vtable[12] = (void *)emit;
    struct streambuf sb = { buf_vtable };
    struct stream s = {stream_vtable + 3, {.rdbuf = &sb, .precision = 6, .fill = -1}};
    if (insert_double(&s, 123.125) != &s || strcmp(output, "123.125")) return 1;
    s.ios.flags = 0x814; /* showpos | internal | fixed */
    s.ios.precision = 2;
    s.ios.width = 9;
    s.ios.fill = '.';
    used = 0;
    insert_float(&s, 1.25f);
    if (strcmp(output, "+....1.25") || s.ios.width != 0) return 2;
    used = 0;
    s.ios.flags = 0x4100; /* uppercase | scientific */
    insert_double(&s, 1.25);
    if (strcmp(output, "1.25E+00")) return 3;
    return 0;
}
