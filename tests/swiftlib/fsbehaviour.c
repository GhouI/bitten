// Driver for fsbehaviour.swift.
#include "darwin.h"

long swl_fsbehaviour_all(void);

int main(void) {
    long bad = swl_fsbehaviour_all();
    if (bad) printf("fsbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("FormatStyle behaviour");
    return 0;
}
