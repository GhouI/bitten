// Driver for difmt.swift.
#include "darwin.h"

long swl_difmt_all(void);

int main(void) {
    long bad = swl_difmt_all();
    if (bad) printf("difmt: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("difmt: date interval formatter as natively");
    return 0;
}
