// Driver for isobehaviour.swift.
#include "darwin.h"

long swl_isobehaviour_all(void);

int main(void) {
    long bad = swl_isobehaviour_all();
    if (bad) printf("isobehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("isobehaviour ok");
    return 0;
}
