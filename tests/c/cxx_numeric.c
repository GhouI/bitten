#include "darwin.h"

typedef struct { uint8_t tag; char data[23]; } ShortString;
#define SUFFIX "ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEEPm"
int parse_int(const ShortString *, size_t *, int) __asm__("__ZNSt3__14stoi" SUFFIX "i");
long parse_long(const ShortString *, size_t *, int) __asm__("__ZNSt3__14stol" SUFFIX "i");
long long parse_ll(const ShortString *, size_t *, int) __asm__("__ZNSt3__15stoll" SUFFIX "i");
unsigned long parse_ul(const ShortString *, size_t *, int) __asm__("__ZNSt3__15stoul" SUFFIX "i");
double parse_double(const ShortString *, size_t *) __asm__("__ZNSt3__14stod" SUFFIX);

int main(void) {
    ShortString a = {20, "  -0xFFwav"}, b = {26, "1234567890123"}, c = {12, "42.5Hz"};
    size_t used = 0;
    CHECK(parse_int(&a, &used, 0) == -255 && used == 7);
    CHECK(parse_long(&a, NULL, 0) == -255);
    CHECK(parse_ll(&b, &used, 10) == 1234567890123LL && used == 13);
    CHECK(parse_ul(&b, NULL, 10) == 1234567890123UL);
    CHECK(parse_double(&c, &used) == 42.5 && used == 4);
    puts("libc++ numeric string conversions ok");
    return 0;
}
