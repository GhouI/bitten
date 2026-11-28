// Driver for frtbehaviour.swift.
#include "darwin.h"

long swl_frtbehaviour_all(void);

int main(void) {
    long bad = swl_frtbehaviour_all();
    if (bad) printf("frtbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift foundation runtime behaviour ok");
    return 0;
}
