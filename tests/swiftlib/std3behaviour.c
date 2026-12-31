// Driver for std3behaviour.swift.
#include "darwin.h"

long swl_std3behaviour_all(void);

int main(void) {
    long bad = swl_std3behaviour_all();
    if (bad) printf("std3behaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift text and chance ok");
    return 0;
}
