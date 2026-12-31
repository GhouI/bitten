// Driver for std2behaviour.swift.
#include "darwin.h"

long swl_std2behaviour_all(void);

int main(void) {
    long bad = swl_std2behaviour_all();
    if (bad) printf("std2behaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift stdlib behaviour ok");
    return 0;
}
