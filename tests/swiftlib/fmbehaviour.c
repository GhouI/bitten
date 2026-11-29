// Driver for fmbehaviour.swift.
#include "darwin.h"

long swl_fmbehaviour_all(void);

int main(void) {
    long bad = swl_fmbehaviour_all();
    if (bad) printf("fmbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("fmbehaviour ok");
    return 0;
}
