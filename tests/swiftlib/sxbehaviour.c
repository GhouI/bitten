// Driver for sxbehaviour.swift.
#include "darwin.h"

long swl_sxbehaviour_all(void);

int main(void) {
    long bad = swl_sxbehaviour_all();
    if (bad) printf("sxbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("sxbehaviour ok");
    return 0;
}
