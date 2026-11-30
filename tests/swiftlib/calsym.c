// Driver for calsym.swift.
#include "darwin.h"

long swl_calsym_all(void);

int main(void) {
    long bad = swl_calsym_all();
    if (bad) printf("calsym: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("calsym: calendar symbols as natively");
    return 0;
}
