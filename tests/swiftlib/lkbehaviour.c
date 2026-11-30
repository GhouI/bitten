// Driver for lkbehaviour.swift.
#include "darwin.h"

long swl_lkbehaviour_all(void);

int main(void) {
    long bad = swl_lkbehaviour_all();
    if (bad) printf("lkbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("lkbehaviour: locale keywords, regions and codes as natively");
    return 0;
}
