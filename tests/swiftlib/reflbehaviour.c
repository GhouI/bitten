// Driver for reflbehaviour.swift.
#include "darwin.h"

long swl_reflbehaviour_all(void);

int main(void) {
    long bad = swl_reflbehaviour_all();
    if (bad) printf("reflbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift reflection behaviour ok");
    return 0;
}
