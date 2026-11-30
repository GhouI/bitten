// Driver for unbehaviour.swift.
#include "darwin.h"

long swl_unbehaviour_all(void);

int main(void) {
    long bad = swl_unbehaviour_all();
    if (bad) printf("unbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift unit behaviour ok");
    return 0;
}
