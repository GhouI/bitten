// Driver for bcbehaviour.swift.
#include "darwin.h"

long swl_bcbehaviour_all(void);

int main(void) {
    long bad = swl_bcbehaviour_all();
    if (bad) printf("bcbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift byte count behaviour ok");
    return 0;
}
